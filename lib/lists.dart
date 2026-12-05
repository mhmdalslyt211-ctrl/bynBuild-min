import 'package:flutter/material.dart';
import 'core.dart';
import 'jobs.dart';

Widget searchBox(String hint, ValueChanged<String> onChanged, {bool autofocus = false}) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        autofocus: autofocus,
        onChanged: onChanged,
        decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search), hintText: hint, border: const OutlineInputBorder(), isDense: true),
      ),
    );

Widget emptyText(String t) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(t, textAlign: TextAlign.center)));

Widget jobTile(BuildContext c, Job j) => Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => JobDetail(id: j.id))),
        leading: CircleAvatar(
          backgroundColor: statusColors[j.status],
          foregroundColor: Colors.white,
          child: Text('${j.no}', style: const TextStyle(fontSize: 11)),
        ),
        title: Text(j.title),
        subtitle: Text('${j.cname} • ${fmtDate(j.receivedAt, time: false)}\n${j.fault}', maxLines: 2, overflow: TextOverflow.ellipsis),
        isThreeLine: true,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(statuses[j.status], style: TextStyle(color: statusColors[j.status], fontWeight: FontWeight.bold, fontSize: 12)),
            if (j.remaining > 0.001) Text('متبقي ${fmt(j.remaining)}', style: const TextStyle(color: Colors.red, fontSize: 12)),
          ],
        ),
      ),
    );

// ───────────── الأجهزة ─────────────
class JobsTab extends StatefulWidget {
  const JobsTab({super.key});
  @override
  State<JobsTab> createState() => _JobsTabState();
}

class _JobsTabState extends State<JobsTab> {
  String _q = '';
  int? _status;
  bool _unpaid = false;

  Widget _chip(String label, bool sel, VoidCallback onTap) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: ChoiceChip(label: Text(label), selected: sel, onSelected: (_) => onTap()),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const JobForm())),
        icon: const Icon(Icons.add_a_photo),
        label: const Text('استلام جهاز'),
      ),
      body: Column(children: [
        searchBox('رقم الاستلام، العميل، الجهاز، IMEI، العطل...', (v) => setState(() => _q = v)),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            children: [
              _chip('الكل', _status == null && !_unpaid, () => setState(() {
                    _status = null;
                    _unpaid = false;
                  })),
              for (var i = 0; i < statuses.length; i++)
                _chip(statuses[i], _status == i && !_unpaid, () => setState(() {
                      _status = i;
                      _unpaid = false;
                    })),
              _chip('غير مسدد', _unpaid, () => setState(() {
                    _status = null;
                    _unpaid = true;
                  })),
            ],
          ),
        ),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: dbVersion,
            builder: (_, __, ___) => FutureBuilder<List<Job>>(
              future: Q.jobs(q: _q, status: _status, unpaidOnly: _unpaid),
              builder: (c, s) {
                if (s.hasError) return emptyText('حدث خطأ: ${s.error}');
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                final l = s.data!;
                if (l.isEmpty) return emptyText('لا توجد أجهزة.\nاضغط "استلام جهاز" لإضافة أول جهاز.');
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: l.length,
                  itemBuilder: (c, i) => jobTile(c, l[i]),
                );
              },
            ),
          ),
        ),
      ]),
    );
  }
}

// ───────────── العملاء ─────────────
class CustomersList extends StatefulWidget {
  final bool pick;
  const CustomersList({super.key, this.pick = false});
  @override
  State<CustomersList> createState() => _CustomersListState();
}

class _CustomersListState extends State<CustomersList> {
  String _q = '';

  Future<List<Object>> _load() => Future.wait<Object>([Q.customers(q: _q), Q.debts()]);

  Future<void> _add() async {
    final r = await inputs(context, 'عميل جديد', [Fld('الاسم'), Fld('رقم الهاتف', '', kPhone), Fld('ملاحظات', '', kMulti)]);
    if (r == null) return;
    if (r[0].isEmpty) {
      if (mounted) snack(context, 'اسم العميل مطلوب');
      return;
    }
    try {
      await Q.addCustomer(r[0], toLatin(r[1]), r[2]);
      bump();
    } catch (e) {
      if (mounted) snack(context, 'تعذر الحفظ: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: widget.pick ? null : FloatingActionButton(onPressed: _add, child: const Icon(Icons.person_add)),
      body: Column(children: [
        searchBox('اسم العميل أو رقم الهاتف', (v) => setState(() => _q = v)),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: dbVersion,
            builder: (_, __, ___) => FutureBuilder<List<Object>>(
              future: _load(),
              builder: (c, s) {
                if (s.hasError) return emptyText('حدث خطأ: ${s.error}');
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                final cs = s.data![0] as List<Customer>;
                final debts = s.data![1] as Map<int, double>;
                if (cs.isEmpty) return emptyText('لا يوجد عملاء');
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: cs.length,
                  itemBuilder: (c, i) {
                    final x = cs[i];
                    final d = debts[x.id] ?? 0;
                    return ListTile(
                      leading: CircleAvatar(child: Text(x.name.isEmpty ? '?' : x.name[0])),
                      title: Text(x.name),
                      subtitle: Text('${x.phone.isEmpty ? 'بدون رقم' : x.phone} • ${x.jobsCount} جهاز'),
                      trailing: d > 0.001 ? Text('عليه ${fmt(d)}', style: const TextStyle(color: Colors.red)) : null,
                      onTap: widget.pick
                          ? () => Navigator.pop(context, x)
                          : () => Navigator.push(c, MaterialPageRoute(builder: (_) => CustomerDetail(id: x.id))),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ]),
    );
  }
}

class CustomerPicker extends StatelessWidget {
  const CustomerPicker({super.key});
  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: AppBar(title: const Text('اختر عميلًا')), body: const CustomersList(pick: true));
}

class CustomerDetail extends StatelessWidget {
  final int id;
  const CustomerDetail({super.key, required this.id});

  Future<List<Object?>> _load() => Future.wait<Object?>([Q.customer(id), Q.jobs(customerId: id, limit: 100000)]);

  Widget _sum(String t, String v, Color? c) => Expanded(
        child: Column(children: [
          FittedBox(child: Text(v, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: c))),
          Text(t, style: const TextStyle(fontSize: 12)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: dbVersion,
      builder: (_, __, ___) => FutureBuilder<List<Object?>>(
        future: _load(),
        builder: (context, s) {
          if (s.hasError) return Scaffold(appBar: AppBar(), body: emptyText('حدث خطأ: ${s.error}'));
          if (!s.hasData) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
          final c = s.data![0] as Customer?;
          final jobs = s.data![1] as List<Job>;
          if (c == null) return Scaffold(appBar: AppBar(), body: emptyText('تم حذف هذا العميل'));
          double total = 0, paid = 0;
          for (final j in jobs) {
            total += j.total;
            paid += j.paid;
          }
          final rem = total - paid;
          return Scaffold(
            appBar: AppBar(title: const Text('ملف العميل'), actions: [
              IconButton(
                icon: const Icon(Icons.edit),
                onPressed: () async {
                  final r = await inputs(context, 'تعديل العميل',
                      [Fld('الاسم', c.name), Fld('رقم الهاتف', c.phone, kPhone), Fld('ملاحظات', c.notes, kMulti)]);
                  if (r == null) return;
                  if (r[0].isEmpty) {
                    if (context.mounted) snack(context, 'اسم العميل مطلوب');
                    return;
                  }
                  try {
                    await Q.updateCustomer(c.id, r[0], toLatin(r[1]), r[2]);
                    bump();
                  } catch (e) {
                    if (context.mounted) snack(context, 'تعذر الحفظ: $e');
                  }
                },
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (jobs.isNotEmpty) {
                    snack(context, 'لا يمكن حذف عميل لديه سجل صيانة');
                    return;
                  }
                  if (!await confirm(context, 'حذف العميل ${c.name}؟', ok: 'حذف')) return;
                  try {
                    await Q.deleteCustomer(c.id);
                    bump();
                    if (context.mounted) Navigator.pop(context);
                  } catch (e) {
                    if (context.mounted) snack(context, 'تعذر الحذف: $e');
                  }
                },
              ),
            ]),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => JobForm(name: c.name, phone: c.phone))),
              icon: const Icon(Icons.add_a_photo),
              label: const Text('استلام جهاز'),
            ),
            body: ListView(padding: const EdgeInsets.only(bottom: 90), children: [
              ListTile(
                leading: const Icon(Icons.person),
                title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('${c.phone.isEmpty ? 'بدون رقم' : c.phone}${c.notes.isEmpty ? '' : '\n${c.notes}'}'),
              ),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    _sum('الأجهزة', '${jobs.length}', null),
                    _sum('إجمالي الفواتير', fmt(total), null),
                    _sum('المدفوع', fmt(paid), Colors.green),
                    _sum('المتبقي', fmt(rem), rem > 0.001 ? Colors.red : null),
                  ]),
                ),
              ),
              const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Text('سجل الصيانة', style: TextStyle(fontWeight: FontWeight.bold))),
              if (jobs.isEmpty) emptyText('لا يوجد سجل صيانة لهذا العميل'),
              for (final j in jobs) jobTile(context, j),
            ]),
          );
        },
      ),
    );
  }
}

// ───────────── المخزون ─────────────
Future<void> editPart(BuildContext c, [Part? p]) async {
  final r = await inputs(c, p == null ? 'قطعة جديدة' : 'تعديل القطعة', [
    Fld('اسم القطعة', p?.name ?? ''),
    Fld('الرمز / الباركود (اختياري)', p?.sku ?? ''),
    Fld('الكمية المتوفرة', '${p?.qty ?? 0}', kNum),
    Fld('سعر الشراء (التكلفة)', plain(p?.cost ?? 0), kNum),
    Fld('سعر البيع', plain(p?.price ?? 0), kNum),
    Fld('تنبيه عند وصول الكمية إلى', '${p?.minQty ?? 1}', kNum),
  ]);
  if (r == null) return;
  if (r[0].isEmpty) {
    if (c.mounted) snack(c, 'اسم القطعة مطلوب');
    return;
  }
  try {
    await Q.savePart(p?.id, {
      'name': r[0],
      'sku': toLatin(r[1]),
      'qty': parseNum(r[2]).round(),
      'cost': parseNum(r[3]),
      'price': parseNum(r[4]),
      'min_qty': parseNum(r[5]).round(),
    });
    bump();
  } catch (e) {
    if (c.mounted) snack(c, 'تعذر الحفظ: $e');
  }
}

class PartsList extends StatefulWidget {
  final bool pick;
  const PartsList({super.key, this.pick = false});
  @override
  State<PartsList> createState() => _PartsListState();
}

class _PartsListState extends State<PartsList> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: widget.pick
          ? null
          : FloatingActionButton.extended(
              onPressed: () => editPart(context), icon: const Icon(Icons.add), label: const Text('قطعة جديدة')),
      body: Column(children: [
        searchBox('اسم القطعة أو الرمز', (v) => setState(() => _q = v)),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: dbVersion,
            builder: (_, __, ___) => FutureBuilder<List<Part>>(
              future: Q.parts(q: _q),
              builder: (c, s) {
                if (s.hasError) return emptyText('حدث خطأ: ${s.error}');
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                final l = s.data!;
                if (l.isEmpty) return emptyText('المخزون فارغ.\nأضف قطع الغيار لتُخصم تلقائيًا عند استخدامها في الصيانة.');
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: l.length,
                  itemBuilder: (c, i) {
                    final x = l[i];
                    return ListTile(
                      title: Text(x.name),
                      subtitle: Text(
                          '${x.sku.isEmpty ? '' : 'رمز: ${x.sku} • '}شراء ${fmt(x.cost)} • بيع ${fmt(x.price)}'),
                      trailing: Chip(
                        label: Text('${x.qty}'),
                        backgroundColor: x.low ? Colors.red.shade100 : Colors.green.shade100,
                        avatar: x.low ? const Icon(Icons.warning_amber, size: 18, color: Colors.red) : null,
                      ),
                      onTap: widget.pick ? () => Navigator.pop(context, x) : () => editPart(context, x),
                      onLongPress: widget.pick
                          ? null
                          : () async {
                              if (!await confirm(context, 'حذف القطعة ${x.name} من المخزون؟', ok: 'حذف')) return;
                              try {
                                await Q.deletePart(x.id);
                                bump();
                              } catch (e) {
                                if (context.mounted) snack(context, 'تعذر الحذف: $e');
                              }
                            },
                    );
                  },
                );
              },
            ),
          ),
        ),
        if (!widget.pick)
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text('اضغط للتعديل • اضغط مطولًا للحذف', style: TextStyle(fontSize: 11, color: Colors.grey)),
          ),
      ]),
    );
  }
}

class PartPicker extends StatelessWidget {
  const PartPicker({super.key});
  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: AppBar(title: const Text('اختر قطعة من المخزون')), body: const PartsList(pick: true));
}

// ───────────── التقارير ─────────────
class ReportsTab extends StatefulWidget {
  const ReportsTab({super.key});
  @override
  State<ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends State<ReportsTab> {
  int _p = 1;
  static const _labels = ['اليوم', 'آخر 7 أيام', 'هذا الشهر', 'الكل'];

  DateTime? _from() {
    final n = DateTime.now();
    final t = DateTime(n.year, n.month, n.day);
    switch (_p) {
      case 0:
        return t;
      case 1:
        return t.subtract(const Duration(days: 6));
      case 2:
        return DateTime(n.year, n.month, 1);
      default:
        return null;
    }
  }

  Future<Map<String, double>> _load() async {
    final f = _from();
    final jobs = await Q.jobs(limit: 100000);
    final pays = await Q.allPayments();
    final parts = await Q.parts();
    bool inRange(String? iso) {
      if (iso == null) return false;
      final d = DateTime.tryParse(iso);
      return d != null && (f == null || !d.isBefore(f));
    }

    double rev = 0, cost = 0, profit = 0, received = 0, delivered = 0, collected = 0, owed = 0, stock = 0;
    for (final j in jobs) {
      if (inRange(j.receivedAt)) received++;
      if (j.status == 3 && inRange(j.deliveredAt)) {
        delivered++;
        rev += j.total;
        cost += j.partsCost;
        profit += j.profit;
      }
      if (j.remaining > 0.001) owed += j.remaining;
    }
    for (final r in pays) {
      if (inRange(r['paid_at'] as String?)) collected += (r['amount'] as num).toDouble();
    }
    for (final x in parts) {
      stock += x.qty * x.cost;
    }
    return {
      'received': received,
      'delivered': delivered,
      'rev': rev,
      'cost': cost,
      'profit': profit,
      'collected': collected,
      'owed': owed,
      'stock': stock,
    };
  }

  Widget _stat(String t, String v, Color c, {VoidCallback? onTap}) => Card(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(t, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 6),
              FittedBox(child: Text(v, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: c))),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: dbVersion,
      builder: (_, __, ___) => FutureBuilder<Map<String, double>>(
        future: _load(),
        builder: (c, s) {
          if (s.hasError) return emptyText('حدث خطأ: ${s.error}');
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final m = s.data!;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Wrap(spacing: 6, children: [
              for (var i = 0; i < _labels.length; i++)
                ChoiceChip(label: Text(_labels[i]), selected: _p == i, onSelected: (_) => setState(() => _p = i)),
            ]),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 2,
              childAspectRatio: 1.6,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _stat('أجهزة مستلمة', fmt(m['received']!), Colors.blueGrey),
                _stat('أجهزة مسلّمة', fmt(m['delivered']!), Colors.indigo),
                _stat('إيراد الأجهزة المسلّمة', money(m['rev']!), Colors.teal),
                _stat('تكلفة قطع الغيار', money(m['cost']!), Colors.orange),
                _stat('صافي الربح', money(m['profit']!), Colors.green),
                _stat('المبالغ المحصّلة', money(m['collected']!), Colors.green),
                _stat('المتبقي على العملاء (اضغط للتفاصيل)', money(m['owed']!), Colors.red,
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UnpaidScreen()))),
                _stat('قيمة المخزون (بسعر الشراء)', money(m['stock']!), Colors.brown),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'الربح = أجرة الصيانة + سعر القطع − تكلفة القطع − الخصم، ويُحسب للأجهزة المسلّمة فقط ضمن الفترة المختارة.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ]);
        },
      ),
    );
  }
}

class UnpaidScreen extends StatelessWidget {
  const UnpaidScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الأجهزة غير المسددة')),
      body: ValueListenableBuilder<int>(
        valueListenable: dbVersion,
        builder: (_, __, ___) => FutureBuilder<List<Job>>(
          future: Q.jobs(unpaidOnly: true, limit: 100000),
          builder: (c, s) {
            if (s.hasError) return emptyText('حدث خطأ: ${s.error}');
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            if (s.data!.isEmpty) return emptyText('لا توجد مبالغ متبقية');
            return ListView(children: [for (final j in s.data!) jobTile(c, j)]);
          },
        ),
      ),
    );
  }
}

// ───────────── البحث الشامل ─────────────
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  int _tick = 0;
  String _q = '';
  String? _err;
  List<Job> _j = [];
  List<Customer> _c = [];
  List<Part> _p = [];

  Future<void> _run(String v) async {
    final t = ++_tick;
    _q = v;
    if (v.trim().isEmpty) {
      setState(() {
        _j = [];
        _c = [];
        _p = [];
        _err = null;
      });
      return;
    }
    try {
      final r = await Future.wait<Object>([Q.jobs(q: v, limit: 50), Q.customers(q: v), Q.parts(q: v)]);
      if (!mounted || t != _tick) return;
      setState(() {
        _j = r[0] as List<Job>;
        _c = r[1] as List<Customer>;
        _p = r[2] as List<Part>;
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  Widget _h(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold)));

  @override
  Widget build(BuildContext context) {
    final none = _q.trim().isNotEmpty && _j.isEmpty && _c.isEmpty && _p.isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('بحث شامل')),
      body: Column(children: [
        searchBox('ابحث في الأجهزة والعملاء والمخزون', _run, autofocus: true),
        Expanded(
          child: _err != null
              ? emptyText('حدث خطأ: $_err')
              : none
                  ? emptyText('لا توجد نتائج')
                  : ListView(children: [
                      if (_j.isNotEmpty) _h('الأجهزة (${_j.length})'),
                      for (final j in _j) jobTile(context, j),
                      if (_c.isNotEmpty) _h('العملاء (${_c.length})'),
                      for (final x in _c)
                        ListTile(
                          leading: const Icon(Icons.person),
                          title: Text(x.name),
                          subtitle: Text(x.phone.isEmpty ? 'بدون رقم' : x.phone),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerDetail(id: x.id))),
                        ),
                      if (_p.isNotEmpty) _h('قطع الغيار (${_p.length})'),
                      for (final x in _p)
                        ListTile(
                          leading: const Icon(Icons.memory),
                          title: Text(x.name),
                          subtitle: Text('الكمية ${x.qty} • بيع ${fmt(x.price)}'),
                          onTap: () => editPart(context, x),
                        ),
                    ]),
        ),
      ]),
    );
  }
}
