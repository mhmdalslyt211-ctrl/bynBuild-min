import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'core.dart';
import 'lists.dart';
import 'receipt.dart';

Future<String?> pickPhoto(BuildContext c, ImageSource s) async {
  try {
    final x = await ImagePicker().pickImage(source: s, maxWidth: 1280, imageQuality: 80);
    return x?.path;
  } catch (e) {
    if (c.mounted) snack(c, 'تعذر فتح الكاميرا أو المعرض: $e');
    return null;
  }
}

Future<ImageSource?> askSource(BuildContext c) {
  return showModalBottomSheet<ImageSource>(
    context: c,
    builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('تصوير بالكاميرا'),
            onTap: () => Navigator.pop(_, ImageSource.camera)),
        ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('اختيار من المعرض'),
            onTap: () => Navigator.pop(_, ImageSource.gallery)),
      ]),
    ),
  );
}

// ───────────── استلام / تعديل جهاز ─────────────
class JobForm extends StatefulWidget {
  final Job? job;
  final String name, phone;
  const JobForm({super.key, this.job, this.name = '', this.phone = ''});
  @override
  State<JobForm> createState() => _JobFormState();
}

class _JobFormState extends State<JobForm> {
  final _f = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.job?.cname ?? widget.name);
  late final _phone = TextEditingController(text: widget.job?.cphone ?? widget.phone);
  late final _model = TextEditingController(text: widget.job?.model ?? '');
  late final _serial = TextEditingController(text: widget.job?.serial ?? '');
  late final _fault = TextEditingController(text: widget.job?.fault ?? '');
  late final _acc = TextEditingController(text: widget.job?.accessories ?? '');
  late final _labor = TextEditingController(text: widget.job == null ? '' : plain(widget.job!.labor));
  final _adv = TextEditingController();
  late String _type = widget.job?.deviceType ?? deviceTypes.first;
  final List<String> _photos = [];
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _model, _serial, _fault, _acc, _labor, _adv]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickCustomer() async {
    final c = await Navigator.push<Customer>(context, MaterialPageRoute(builder: (_) => const CustomerPicker()));
    if (c != null) {
      setState(() {
        _name.text = c.name;
        _phone.text = c.phone;
      });
    }
  }

  Future<void> _addPhoto() async {
    final s = await askSource(context);
    if (s == null || !mounted) return;
    final x = await pickPhoto(context, s);
    if (x != null) setState(() => _photos.add(x));
  }

  Future<void> _save() async {
    if (!_f.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final cid = await Q.customerFor(_name.text.trim(), toLatin(_phone.text.trim()));
      final data = <String, Object?>{
        'customer_id': cid,
        'device_type': _type,
        'model': _model.text.trim(),
        'serial': toLatin(_serial.text.trim()),
        'fault': _fault.text.trim(),
        'accessories': _acc.text.trim(),
        'labor': parseNum(_labor.text),
      };
      if (widget.job == null) {
        final id = await Q.createJob(data, _photos, parseNum(_adv.text));
        bump();
        if (!mounted) return;
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => JobDetail(id: id, justCreated: true)));
      } else {
        await Q.updateJob(widget.job!.id, data);
        bump();
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        snack(context, 'تعذر الحفظ: $e');
      }
    }
  }

  Widget _tf(TextEditingController c, String l,
          {bool req = false, int lines = 1, TextInputType? kb, String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: c,
          maxLines: lines,
          keyboardType: kb,
          validator: req ? (v) => (v == null || v.trim().isEmpty) ? 'هذا الحقل مطلوب' : null : null,
          decoration: InputDecoration(labelText: l, hintText: hint, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final edit = widget.job != null;
    return Scaffold(
      appBar: AppBar(title: Text(edit ? 'تعديل بيانات الجهاز' : 'استلام جهاز جديد')),
      body: Form(
        key: _f,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            const Text('بيانات العميل', style: TextStyle(fontWeight: FontWeight.bold)),
            const Spacer(),
            TextButton.icon(onPressed: _pickCustomer, icon: const Icon(Icons.person_search), label: const Text('عميل سابق')),
          ]),
          _tf(_name, 'اسم العميل', req: true),
          _tf(_phone, 'رقم الهاتف', kb: TextInputType.phone),
          const SizedBox(height: 4),
          const Text('بيانات الجهاز', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              value: _type,
              decoration: const InputDecoration(labelText: 'نوع الجهاز', border: OutlineInputBorder()),
              items: [for (final t in deviceTypes) DropdownMenuItem(value: t, child: Text(t))],
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
          ),
          _tf(_model, 'الماركة / الموديل'),
          _tf(_serial, 'الرقم التسلسلي / IMEI'),
          _tf(_fault, 'وصف العطل', req: true, lines: 3),
          _tf(_acc, 'الملحقات وحالة الجهاز', lines: 2, hint: 'شريحة، غطاء، شاحن، خدوش، شاشة مكسورة...'),
          _tf(_labor, 'أجرة الصيانة المتفق عليها', kb: const TextInputType.numberWithOptions(decimal: true)),
          if (!edit) _tf(_adv, 'المبلغ المدفوع مقدمًا', kb: const TextInputType.numberWithOptions(decimal: true)),
          if (!edit) ...[
            Row(children: [
              const Text('صور الجهاز عند الاستلام', style: TextStyle(fontWeight: FontWeight.bold)),
              const Spacer(),
              TextButton.icon(onPressed: _addPhoto, icon: const Icon(Icons.add_a_photo), label: const Text('إضافة صورة')),
            ]),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final p in _photos)
                Stack(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(File(p), width: 84, height: 84, fit: BoxFit.cover, cacheWidth: 250),
                  ),
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: InkWell(
                      onTap: () => setState(() => _photos.remove(p)),
                      child: const CircleAvatar(radius: 11, backgroundColor: Colors.red, child: Icon(Icons.close, size: 14, color: Colors.white)),
                    ),
                  ),
                ]),
            ]),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check),
            label: Text(edit ? 'حفظ التعديلات' : 'حفظ واستلام الجهاز'),
          ),
        ]),
      ),
    );
  }
}

// ───────────── تفاصيل الجهاز ─────────────
class _D {
  final Job? job;
  final List<Map<String, Object?>> parts, pays, photos;
  _D(this.job, this.parts, this.pays, this.photos);
}

class JobDetail extends StatefulWidget {
  final int id;
  final bool justCreated;
  const JobDetail({super.key, required this.id, this.justCreated = false});
  @override
  State<JobDetail> createState() => _JobDetailState();
}

class _JobDetailState extends State<JobDetail> {
  @override
  void initState() {
    super.initState();
    if (widget.justCreated) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final ok = await confirm(context, 'تم حفظ الاستلام. هل تريد طباعة سند الاستلام الآن؟', ok: 'طباعة');
        if (ok && mounted) _receipt(false);
      });
    }
  }

  Future<_D> _load() async {
    final j = await Q.job(widget.id);
    final r = await Future.wait<Object>([Q.jobParts(widget.id), Q.payments(widget.id), Q.photos(widget.id)]);
    return _D(j, r[0] as List<Map<String, Object?>>, r[1] as List<Map<String, Object?>>, r[2] as List<Map<String, Object?>>);
  }

  void _receipt(bool invoice) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => ReceiptScreen(jobId: widget.id, invoice: invoice)));

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) snack(context, 'تعذر تنفيذ العملية: $e');
    }
  }

  Future<void> _setStatus(Job j, int s) async {
    if (s == j.status) return;
    if (s == 3 && j.remaining > 0.001) {
      final ok = await confirm(context, 'يوجد مبلغ متبقٍ ${money(j.remaining)}. هل تريد تسليم الجهاز؟', ok: 'تسليم');
      if (!ok) return;
    }
    await Q.updateJob(j.id, {'status': s, 'delivered_at': s == 3 ? DateTime.now().toIso8601String() : null});
    bump();
    if (s == 3 && mounted) {
      final p = await confirm(context, 'تم تسليم الجهاز. هل تريد طباعة فاتورة التسليم؟', ok: 'طباعة');
      if (p && mounted) _receipt(true);
    }
  }

  Future<void> _editNum(Job j, String title, String col, double cur) async {
    final r = await inputs(context, title, [Fld(title, plain(cur), kNum)]);
    if (r == null) return;
    await _run(() async {
      await Q.updateJob(j.id, {col: parseNum(r[0])});
      bump();
    });
  }

  Future<void> _editWork(Job j) async {
    final r = await inputs(context, 'الإصلاح المنفذ', [Fld('وصف ما تم إصلاحه', j.workDone, kMulti)]);
    if (r == null) return;
    await _run(() async {
      await Q.updateJob(j.id, {'work_done': r[0]});
      bump();
    });
  }

  Future<void> _addPartFromStock(Job j) async {
    final part = await Navigator.push<Part>(context, MaterialPageRoute(builder: (_) => const PartPicker()));
    if (part == null || !mounted) return;
    final r = await inputs(context, part.name, [
      Fld('الكمية (المتوفر ${part.qty})', '1', kNum),
      Fld('سعر البيع للعميل', plain(part.price), kNum),
    ]);
    if (r == null) return;
    final qty = parseNum(r[0]).round();
    if (qty <= 0) {
      if (mounted) snack(context, 'أدخل كمية صحيحة');
      return;
    }
    await _run(() async {
      await Q.addJobPart(j.id, partId: part.id, name: part.name, qty: qty, cost: part.cost, price: parseNum(r[1]));
      bump();
    });
  }

  Future<void> _addPartManual(Job j) async {
    final r = await inputs(context, 'قطعة يدوية', [
      Fld('اسم القطعة'),
      Fld('الكمية', '1', kNum),
      Fld('سعر الشراء (التكلفة)', '0', kNum),
      Fld('سعر البيع للعميل', '0', kNum),
    ]);
    if (r == null) return;
    final qty = parseNum(r[1]).round();
    if (r[0].isEmpty || qty <= 0) {
      if (mounted) snack(context, 'أدخل اسم القطعة وكمية صحيحة');
      return;
    }
    await _run(() async {
      await Q.addJobPart(j.id, name: r[0], qty: qty, cost: parseNum(r[2]), price: parseNum(r[3]));
      bump();
    });
  }

  Future<void> _addPart(Job j) async {
    final c = await showModalBottomSheet<int>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.inventory_2), title: const Text('من المخزون (يُخصم تلقائيًا)'), onTap: () => Navigator.pop(_, 0)),
          ListTile(leading: const Icon(Icons.edit), title: const Text('قطعة يدوية (بدون مخزون)'), onTap: () => Navigator.pop(_, 1)),
        ]),
      ),
    );
    if (c == null || !mounted) return;
    if (c == 0) {
      await _addPartFromStock(j);
    } else {
      await _addPartManual(j);
    }
  }

  Future<void> _addPayment(Job j) async {
    final r = await inputs(context, 'تسجيل دفعة', [
      Fld('المبلغ', j.remaining > 0 ? plain(j.remaining) : '', kNum),
      Fld('ملاحظة (اختياري)'),
    ]);
    if (r == null) return;
    final a = parseNum(r[0]);
    if (a <= 0) {
      if (mounted) snack(context, 'أدخل مبلغًا صحيحًا');
      return;
    }
    await _run(() async {
      await Q.addPayment(j.id, a, r[1]);
      bump();
    });
  }

  Future<void> _addPhoto(Job j) async {
    final s = await askSource(context);
    if (s == null || !mounted) return;
    final x = await pickPhoto(context, s);
    if (x == null) return;
    await _run(() async {
      await Q.addPhoto(j.id, x);
      bump();
    });
  }

  void _view(String f) => showDialog(
        context: context,
        builder: (_) => Dialog(
          insetPadding: const EdgeInsets.all(8),
          child: InteractiveViewer(child: Image.file(File(AppDb.photoPath(f)))),
        ),
      );

  Future<void> _delete(Job j) async {
    if (!await confirm(context, 'حذف هذا الجهاز وكل بياناته؟ سيتم إرجاع القطع المخصومة إلى المخزون.', ok: 'حذف')) return;
    await _run(() async {
      await Q.deleteJob(j.id);
      bump();
      if (mounted) Navigator.pop(context);
    });
  }

  Widget _card(String title, List<Widget> kids, {Widget? action}) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
              if (action != null) action,
            ]),
            const SizedBox(height: 6),
            ...kids,
          ]),
        ),
      );

  Widget _info(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 90, child: Text(k, style: const TextStyle(color: Colors.grey))),
          Expanded(child: Text(v.isEmpty ? '-' : v)),
        ]),
      );

  Widget _row(String k, String v, {Color? color, bool bold = false, VoidCallback? onEdit}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(k)),
          Text(v, style: TextStyle(color: color, fontWeight: bold ? FontWeight.bold : null)),
          if (onEdit != null)
            IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit, size: 18), onPressed: onEdit)
          else
            const SizedBox(width: 8),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: dbVersion,
      builder: (_, __, ___) => FutureBuilder<_D>(
        future: _load(),
        builder: (context, s) {
          if (s.hasError) return Scaffold(appBar: AppBar(), body: emptyText('حدث خطأ: ${s.error}'));
          if (!s.hasData) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
          final d = s.data!;
          final j = d.job;
          if (j == null) return Scaffold(appBar: AppBar(), body: emptyText('تم حذف هذا السجل'));
          return Scaffold(
            appBar: AppBar(title: Text('جهاز رقم ${j.no}'), actions: [
              IconButton(
                  icon: const Icon(Icons.edit),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => JobForm(job: j)))),
              IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(j)),
            ]),
            body: ListView(padding: const EdgeInsets.all(12), children: [
              _card('الحالة', [
                Wrap(spacing: 6, children: [
                  for (var i = 0; i < statuses.length; i++)
                    ChoiceChip(
                      label: Text(statuses[i]),
                      selected: j.status == i,
                      selectedColor: statusColors[i].withAlpha(70),
                      onSelected: (_) => _run(() => _setStatus(j, i)),
                    ),
                ]),
              ]),
              _card('بيانات الاستلام', [
                _info('العميل', j.cname),
                _info('الهاتف', j.cphone),
                _info('الجهاز', j.title),
                _info('التسلسلي/IMEI', j.serial),
                _info('العطل', j.fault),
                _info('الملحقات/الحالة', j.accessories),
                _info('تاريخ الاستلام', fmtDate(j.receivedAt)),
                if (j.deliveredAt != null) _info('تاريخ التسليم', fmtDate(j.deliveredAt)),
              ]),
              _card('الصور', [
                SizedBox(
                  height: 92,
                  child: d.photos.isEmpty
                      ? const Align(alignment: AlignmentDirectional.centerStart, child: Text('لا توجد صور'))
                      : ListView(scrollDirection: Axis.horizontal, children: [
                          for (final p in d.photos)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: Stack(children: [
                                InkWell(
                                  onTap: () => _view(p['file'] as String),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.file(File(AppDb.photoPath(p['file'] as String)),
                                        width: 90, height: 90, fit: BoxFit.cover, cacheWidth: 270,
                                        errorBuilder: (_, __, ___) =>
                                            const SizedBox(width: 90, height: 90, child: Icon(Icons.broken_image))),
                                  ),
                                ),
                                PositionedDirectional(
                                  top: 0,
                                  end: 0,
                                  child: InkWell(
                                    onTap: () async {
                                      if (!await confirm(context, 'حذف الصورة؟', ok: 'حذف')) return;
                                      await _run(() async {
                                        await Q.deletePhoto(p['id'] as int, p['file'] as String);
                                        bump();
                                      });
                                    },
                                    child: const CircleAvatar(
                                        radius: 11, backgroundColor: Colors.red, child: Icon(Icons.close, size: 14, color: Colors.white)),
                                  ),
                                ),
                              ]),
                            ),
                        ]),
                ),
              ], action: TextButton.icon(onPressed: () => _addPhoto(j), icon: const Icon(Icons.add_a_photo), label: const Text('إضافة'))),
              _card('الإصلاح المنفذ', [
                Text(j.workDone.isEmpty ? 'لم يُسجل بعد' : j.workDone),
              ], action: IconButton(icon: const Icon(Icons.edit), onPressed: () => _editWork(j))),
              _card('القطع المستبدلة', [
                if (d.parts.isEmpty) const Text('لا توجد قطع'),
                for (final r in d.parts)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(r['name'] as String),
                    subtitle: Text('${r['qty']} × ${money(r['price'] as num)}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(money((r['qty'] as int) * (r['price'] as num))),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () async {
                          if (!await confirm(context, 'حذف القطعة؟ ${r['part_id'] != null ? 'ستعود الكمية للمخزون.' : ''}', ok: 'حذف')) return;
                          await _run(() async {
                            await Q.removeJobPart(r['id'] as int);
                            bump();
                          });
                        },
                      ),
                    ]),
                  ),
              ], action: TextButton.icon(onPressed: () => _addPart(j), icon: const Icon(Icons.add), label: const Text('إضافة'))),
              _card('الحساب', [
                _row('أجرة الصيانة', money(j.labor), onEdit: () => _editNum(j, 'أجرة الصيانة', 'labor', j.labor)),
                _row('قطع الغيار', money(j.partsPrice)),
                _row('الخصم', '- ${money(j.discount)}', onEdit: () => _editNum(j, 'الخصم', 'discount', j.discount)),
                const Divider(),
                _row('الإجمالي', money(j.total), bold: true),
                _row('المدفوع', money(j.paid), color: Colors.green),
                _row('المتبقي', money(j.remaining), bold: true, color: j.remaining > 0.001 ? Colors.red : Colors.green),
                const Divider(),
                _row('الربح (للمحل فقط)', money(j.profit), color: Colors.teal),
              ]),
              _card('الدفعات', [
                if (d.pays.isEmpty) const Text('لا توجد دفعات'),
                for (final r in d.pays)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(money(r['amount'] as num)),
                    subtitle: Text('${fmtDate(r['paid_at'] as String?)}${(r['note'] as String).isEmpty ? '' : ' • ${r['note']}'}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20),
                      onPressed: () async {
                        if (!await confirm(context, 'حذف هذه الدفعة؟', ok: 'حذف')) return;
                        await _run(() async {
                          await Q.deletePayment(r['id'] as int);
                          bump();
                        });
                      },
                    ),
                  ),
              ], action: TextButton.icon(onPressed: () => _addPayment(j), icon: const Icon(Icons.payments), label: const Text('دفعة'))),
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: () => _receipt(false), icon: const Icon(Icons.receipt_long), label: const Text('سند الاستلام'))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton.icon(onPressed: () => _receipt(true), icon: const Icon(Icons.print), label: const Text('فاتورة التسليم'))),
              ]),
              const SizedBox(height: 30),
            ]),
          );
        },
      ),
    );
  }
}
